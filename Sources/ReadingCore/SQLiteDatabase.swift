import Foundation
import SQLite3

public enum SQLiteValue: Sendable {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)

    public static func int(_ value: Int) -> SQLiteValue { .integer(Int64(value)) }
    public static func bool(_ value: Bool) -> SQLiteValue { .integer(value ? 1 : 0) }
    public static func optionalText(_ value: String?) -> SQLiteValue {
        value.map { .text($0) } ?? .null
    }
    public static func optionalReal(_ value: Double?) -> SQLiteValue {
        value.map { .real($0) } ?? .null
    }
    public static func optionalDate(_ value: Date?) -> SQLiteValue {
        value.map { .real($0.timeIntervalSince1970) } ?? .null
    }
}

public struct SQLiteRow: Sendable {
    private let values: [SQLiteValue]

    init(values: [SQLiteValue]) {
        self.values = values
    }

    public func text(_ index: Int) -> String {
        switch values[index] {
        case let .text(s): return s
        case let .integer(i): return String(i)
        case let .real(d): return String(d)
        case .null: return ""
        }
    }

    public func optionalText(_ index: Int) -> String? {
        switch values[index] {
        case .null: return nil
        default: return text(index)
        }
    }

    public func int(_ index: Int) -> Int {
        Int(int64(index))
    }

    public func optionalInt(_ index: Int) -> Int? {
        switch values[index] {
        case .null: return nil
        default: return Int(int64(index))
        }
    }

    public func int64(_ index: Int) -> Int64 {
        switch values[index] {
        case let .integer(i): return i
        case let .real(d): return Int64(d)
        case let .text(s): return Int64(s) ?? 0
        case .null: return 0
        }
    }

    public func double(_ index: Int) -> Double {
        switch values[index] {
        case let .real(d): return d
        case let .integer(i): return Double(i)
        case let .text(s): return Double(s) ?? 0
        case .null: return 0
        }
    }

    public func optionalDouble(_ index: Int) -> Double? {
        switch values[index] {
        case .null: return nil
        default: return double(index)
        }
    }

    public func bool(_ index: Int) -> Bool {
        int64(index) != 0
    }

    public func date(_ index: Int) -> Date {
        Date(timeIntervalSince1970: double(index))
    }

    public func optionalDate(_ index: Int) -> Date? {
        optionalDouble(index).map { Date(timeIntervalSince1970: $0) }
    }
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Thin, thread-safe SQLite3 wrapper with zero external dependencies.
public final class SQLiteDatabase: @unchecked Sendable {
    public let path: String
    public let readOnly: Bool
    private var handle: OpaquePointer?
    private var transactionDepth = 0
    private let lock = NSRecursiveLock()

    public var isInMemory: Bool {
        path == ":memory:"
    }

    public init(path: String, readOnly: Bool = false) throws {
        self.path = path
        self.readOnly = readOnly

        if !readOnly && path != ":memory:" {
            let parent = URL(fileURLWithPath: path).deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        }

        let flags: Int32 = readOnly
            ? (SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX)
            : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX)

        var db: OpaquePointer?
        let rc = sqlite3_open_v2(path, &db, flags, nil)
        guard rc == SQLITE_OK, let opened = db else {
            let message = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unable to open SQLite database"
            if let db { sqlite3_close(db) }
            throw ReadingCoreError.sqliteError(code: rc, message: message)
        }
        self.handle = opened

        sqlite3_busy_timeout(opened, 5_000)
        if !readOnly {
            try execute("PRAGMA foreign_keys = ON;")
            if !isInMemory {
                try execute("PRAGMA journal_mode = WAL;")
                try execute("PRAGMA synchronous = NORMAL;")
            }
        }
    }

    deinit {
        lock.lock()
        defer { lock.unlock() }
        if let handle {
            sqlite3_close_v2(handle)
            self.handle = nil
        }
    }

    public func execute(_ sql: String, bindings: [SQLiteValue] = []) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let db = handle else {
            throw ReadingCoreError.sqliteError(code: SQLITE_MISUSE, message: "Database is closed")
        }

        if bindings.isEmpty {
            var errMsg: UnsafeMutablePointer<CChar>?
            let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
            if rc != SQLITE_OK {
                let message = errMsg.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(db))
                sqlite3_free(errMsg)
                throw ReadingCoreError.sqliteError(code: rc, message: message)
            }
            return
        }

        var stmt: OpaquePointer?
        let prepRC = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard prepRC == SQLITE_OK, let statement = stmt else {
            throw ReadingCoreError.sqliteError(code: prepRC, message: String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }

        try bind(bindings, to: statement, db: db)

        let stepRC = sqlite3_step(statement)
        guard stepRC == SQLITE_DONE || stepRC == SQLITE_ROW else {
            throw ReadingCoreError.sqliteError(code: stepRC, message: String(cString: sqlite3_errmsg(db)))
        }
    }

    public func query(_ sql: String, bindings: [SQLiteValue] = []) throws -> [SQLiteRow] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = handle else {
            throw ReadingCoreError.sqliteError(code: SQLITE_MISUSE, message: "Database is closed")
        }

        var stmt: OpaquePointer?
        let prepRC = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard prepRC == SQLITE_OK, let statement = stmt else {
            throw ReadingCoreError.sqliteError(code: prepRC, message: String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(statement) }

        try bind(bindings, to: statement, db: db)

        let columnCount = Int(sqlite3_column_count(statement))
        var rows: [SQLiteRow] = []

        while true {
            let rc = sqlite3_step(statement)
            if rc == SQLITE_ROW {
                var values: [SQLiteValue] = []
                values.reserveCapacity(columnCount)
                for col in 0..<columnCount {
                    let colIdx = Int32(col)
                    switch sqlite3_column_type(statement, colIdx) {
                    case SQLITE_NULL:
                        values.append(.null)
                    case SQLITE_INTEGER:
                        values.append(.integer(sqlite3_column_int64(statement, colIdx)))
                    case SQLITE_FLOAT:
                        values.append(.real(sqlite3_column_double(statement, colIdx)))
                    default:
                        if let cStr = sqlite3_column_text(statement, colIdx) {
                            values.append(.text(String(cString: cStr)))
                        } else {
                            values.append(.text(""))
                        }
                    }
                }
                rows.append(SQLiteRow(values: values))
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw ReadingCoreError.sqliteError(code: rc, message: String(cString: sqlite3_errmsg(db)))
            }
        }

        return rows
    }

    public func inTransaction<T>(_ body: () throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        if transactionDepth == 0 {
            try execute("BEGIN IMMEDIATE TRANSACTION;")
            transactionDepth = 1
            do {
                let result = try body()
                try execute("COMMIT TRANSACTION;")
                transactionDepth = 0
                return result
            } catch {
                try? execute("ROLLBACK TRANSACTION;")
                transactionDepth = 0
                throw error
            }
        } else {
            let savepoint = "sp_\(transactionDepth)"
            try execute("SAVEPOINT \(savepoint);")
            transactionDepth += 1
            do {
                let result = try body()
                transactionDepth -= 1
                try execute("RELEASE SAVEPOINT \(savepoint);")
                return result
            } catch {
                transactionDepth -= 1
                try? execute("ROLLBACK TO SAVEPOINT \(savepoint);")
                try? execute("RELEASE SAVEPOINT \(savepoint);")
                throw error
            }
        }
    }

    /// Exports a consistent snapshot of the live database (safe with WAL mode).
    public func backup(to destinationURL: URL) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let srcDB = handle else {
            throw ReadingCoreError.sqliteError(code: SQLITE_MISUSE, message: "Database is closed")
        }

        let fm = FileManager.default
        try fm.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        for suffix in ["", "-wal", "-shm"] {
            let candidate = URL(fileURLWithPath: destinationURL.path + suffix)
            if fm.fileExists(atPath: candidate.path) {
                try fm.removeItem(at: candidate)
            }
        }

        var destDB: OpaquePointer?
        let openRC = sqlite3_open_v2(
            destinationURL.path,
            &destDB,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX,
            nil
        )
        guard openRC == SQLITE_OK, let openedDest = destDB else {
            let message = destDB.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unable to create backup file"
            if let destDB { sqlite3_close(destDB) }
            throw ReadingCoreError.sqliteError(code: openRC, message: message)
        }
        defer { sqlite3_close_v2(openedDest) }

        guard let backup = sqlite3_backup_init(openedDest, "main", srcDB, "main") else {
            throw ReadingCoreError.sqliteError(
                code: sqlite3_errcode(openedDest),
                message: String(cString: sqlite3_errmsg(openedDest))
            )
        }

        let stepRC = sqlite3_backup_step(backup, -1)
        let finishRC = sqlite3_backup_finish(backup)
        guard stepRC == SQLITE_DONE && finishRC == SQLITE_OK else {
            let errCode = finishRC != SQLITE_OK ? finishRC : stepRC
            throw ReadingCoreError.sqliteError(code: errCode, message: String(cString: sqlite3_errmsg(openedDest)))
        }

        // Convert backup header from WAL to DELETE journal mode so the exported file is a
        // clean, self-contained single-file SQLite database readable even in read-only mode.
        _ = sqlite3_exec(openedDest, "PRAGMA journal_mode = DELETE;", nil, nil, nil)
    }

    /// Replaces this database's contents from a validated SQLite backup file.
    public func restore(from sourceURL: URL, requiredTables: [String]) throws {
        lock.lock()
        defer { lock.unlock() }
        guard handle != nil else {
            throw ReadingCoreError.sqliteError(code: SQLITE_MISUSE, message: "Database is closed")
        }

        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw ReadingCoreError.invalidBackupFile("Backup file does not exist.")
        }

        // 1. Validate source SQLite file in an isolated scope so the validator handle closes immediately.
        do {
            let validator = try SQLiteDatabase(path: sourceURL.path, readOnly: true)
            let checkRows = try validator.query("PRAGMA quick_check;")
            guard checkRows.first?.text(0).lowercased() == "ok" else {
                throw ReadingCoreError.invalidBackupFile("SQLite integrity check failed.")
            }

            let tableRows = try validator.query(
                "SELECT name FROM sqlite_master WHERE type = 'table';"
            )
            let existingTables = Set(tableRows.map { $0.text(0) })
            for required in requiredTables where !existingTables.contains(required) {
                throw ReadingCoreError.invalidBackupFile("Missing required table '\(required)'.")
            }
        } catch let error as ReadingCoreError {
            if case .invalidBackupFile = error {
                throw error
            }
            throw ReadingCoreError.invalidBackupFile(error.localizedDescription)
        } catch {
            throw ReadingCoreError.invalidBackupFile("Unable to validate backup schema: \(error.localizedDescription)")
        }

        // 2. Restore into either an in-memory DB or a file-backed DB (closing & reopening cleanly).
        if isInMemory {
            guard let destDB = handle else {
                throw ReadingCoreError.sqliteError(code: SQLITE_MISUSE, message: "Database is closed")
            }
            var srcDB: OpaquePointer?
            let openRC = sqlite3_open_v2(
                sourceURL.path,
                &srcDB,
                SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX,
                nil
            )
            guard openRC == SQLITE_OK, let openedSrc = srcDB else {
                if let srcDB { sqlite3_close(srcDB) }
                throw ReadingCoreError.invalidBackupFile("Unable to open backup file for restore.")
            }
            defer { sqlite3_close_v2(openedSrc) }

            guard let backup = sqlite3_backup_init(destDB, "main", openedSrc, "main") else {
                throw ReadingCoreError.sqliteError(
                    code: sqlite3_errcode(destDB),
                    message: String(cString: sqlite3_errmsg(destDB))
                )
            }
            let stepRC = sqlite3_backup_step(backup, -1)
            let finishRC = sqlite3_backup_finish(backup)
            guard stepRC == SQLITE_DONE && finishRC == SQLITE_OK else {
                let errCode = finishRC != SQLITE_OK ? finishRC : stepRC
                throw ReadingCoreError.sqliteError(code: errCode, message: String(cString: sqlite3_errmsg(destDB)))
            }
            return
        }

        // File-backed database: close current connection, replace file cleanly, and reopen.
        if let current = handle {
            sqlite3_close_v2(current)
            handle = nil
        }

        let fm = FileManager.default
        let targetURL = URL(fileURLWithPath: path)
        let stagedURL = targetURL.deletingLastPathComponent()
            .appendingPathComponent(".restore-\(UUID().uuidString).sqlite")

        defer {
            try? fm.removeItem(at: stagedURL)
        }

        do {
            // Snapshot backup into staged file via SQLite backup API so WAL/page state is clean.
            let srcSnapshot = try SQLiteDatabase(path: sourceURL.path, readOnly: true)
            try srcSnapshot.backup(to: stagedURL)

            for suffix in ["", "-wal", "-shm"] {
                let existing = URL(fileURLWithPath: path + suffix)
                if fm.fileExists(atPath: existing.path) {
                    try fm.removeItem(at: existing)
                }
            }
            try fm.moveItem(at: stagedURL, to: targetURL)
        } catch {
            // Attempt to reopen original file if staging failed.
            try? reopenFileHandle()
            throw error
        }

        try reopenFileHandle()
    }

    private func reopenFileHandle() throws {
        var db: OpaquePointer?
        let rc = sqlite3_open_v2(
            path,
            &db,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX,
            nil
        )
        guard rc == SQLITE_OK, let opened = db else {
            let message = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unable to reopen SQLite database"
            if let db { sqlite3_close(db) }
            throw ReadingCoreError.sqliteError(code: rc, message: message)
        }
        self.handle = opened
        sqlite3_busy_timeout(opened, 5_000)
        try execute("PRAGMA foreign_keys = ON;")
        try execute("PRAGMA journal_mode = WAL;")
        try execute("PRAGMA synchronous = NORMAL;")
    }

    private func bind(_ bindings: [SQLiteValue], to statement: OpaquePointer, db: OpaquePointer) throws {
        for (idx, value) in bindings.enumerated() {
            let bindIndex = Int32(idx + 1)
            let rc: Int32
            switch value {
            case .null:
                rc = sqlite3_bind_null(statement, bindIndex)
            case let .integer(i):
                rc = sqlite3_bind_int64(statement, bindIndex, i)
            case let .real(d):
                rc = sqlite3_bind_double(statement, bindIndex, d)
            case let .text(s):
                rc = sqlite3_bind_text(statement, bindIndex, s, -1, sqliteTransient)
            }
            if rc != SQLITE_OK {
                throw ReadingCoreError.sqliteError(code: rc, message: String(cString: sqlite3_errmsg(db)))
            }
        }
    }
}
